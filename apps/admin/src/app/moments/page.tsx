'use client';

import { useState } from 'react';
import { collection, doc, query, updateDoc } from 'firebase/firestore';
import {
  ANNOUNCEMENT_CATEGORY_LABELS,
  announcementBadgeLabel,
  AnnouncementCategory,
  getDb,
} from '@familyline/shared';
import { Flag, Heart } from 'lucide-react';
import { AdminGuard } from '@/components/AdminGuard';
import { AdminShell } from '@/components/Sidebar';
import { Button } from '@/components/ui/button';
import { Badge } from '@/components/ui/badge';
import { ContentCard } from '@/components/admin/ContentCard';
import { DataState } from '@/components/admin/DataState';
import { EmptyState } from '@/components/admin/EmptyState';
import { Pagination } from '@/components/admin/Pagination';
import { CardSkeletonGrid } from '@/components/admin/Skeletons';
import { useAdminAction } from '@/hooks/useAdminAction';
import { useAlbumMedia, useFamilies, useMoments } from '@/hooks/useAdminData';
import { useCollection } from '@/hooks/useCollection';
import { displayField, formatDate } from '@/lib/normalize';
import { fromMedia, fromMoment, KIND_LABELS, SharedItem } from '@/lib/sharedItems';

type Tab = 'moments' | 'albums' | 'news';

const TABS: { id: Tab; label: string }[] = [
  { id: 'moments', label: 'Moments' },
  { id: 'albums', label: 'Albums' },
  { id: 'news', label: 'Family news' },
];
const PAGE_SIZE = 12;

const normalizeNews = (id: string, data: Record<string, unknown>) => ({
  id,
  groupId: String(data.groupId ?? ''),
  authorName: displayField(data.authorName as string | undefined, 'Unknown'),
  title: String(data.title ?? ''),
  body: String(data.body ?? ''),
  category: (String(data.category) in ANNOUNCEMENT_CATEGORY_LABELS
    ? data.category
    : 'other') as AnnouncementCategory,
  customTitle: data.customTitle ? String(data.customTitle) : undefined,
  photos: (Array.isArray(data.media) ? (data.media as { url?: string }[]) : [])
    .map((m) => m.url)
    .filter((url): url is string => Boolean(url)),
  createdAt: Number(data.createdAt ?? 0),
  isPublic: data.visibility === 'everyone',
});

export default function MomentsPage() {
  const moments = useMoments();
  const media = useAlbumMedia();
  const news = useCollection(() => query(collection(getDb(), 'announcements')), normalizeNews);
  const families = useFamilies();
  const { busy, run } = useAdminAction();
  const [tab, setTab] = useState<Tab>('moments');
  const [familyId, setFamilyId] = useState('all');
  const [kind, setKind] = useState<'all' | SharedItem['kind']>('all');
  const [requestedPage, setPage] = useState(1);

  const inFamily = (item: { groupId: string }) => familyId === 'all' || item.groupId === familyId;
  const newestFirst = (a: { createdAt: number }, b: { createdAt: number }) =>
    b.createdAt - a.createdAt;
  const items = (
    tab === 'albums' ? (media.data ?? []).map(fromMedia) : (moments.data ?? []).map(fromMoment)
  )
    .filter((item) => inFamily(item) && (kind === 'all' || item.kind === kind))
    .sort(newestFirst);
  const posts = (news.data ?? []).filter(inFamily).sort(newestFirst);

  const total = tab === 'news' ? posts.length : items.length;
  const totalPages = Math.max(1, Math.ceil(total / PAGE_SIZE));
  const page = Math.min(requestedPage, totalPages);
  const onThisPage = <T,>(list: T[]) => list.slice((page - 1) * PAGE_SIZE, page * PAGE_SIZE);
  const familyName = (id: string) => families.data?.find((f) => f.id === id)?.name;

  const flag = (item: SharedItem) =>
    run({
      work: () =>
        updateDoc(doc(getDb(), item.source, item.id), {
          flagged: true,
          moderationStatus: 'pending',
          flagReason: 'Flagged by admin for review',
        }),
      success: 'Added to “Flagged content”',
      failure: 'That didn’t work. Please try again.',
      action: 'flag_moment',
      targetType: 'moment',
      targetId: item.id,
      details: `Flagged a ${KIND_LABELS[item.kind].toLowerCase()} from ${item.personName}`,
    });

  const source = { moments, albums: media, news }[tab];

  return (
    <AdminGuard>
      <AdminShell
        title="Photos and posts"
        intro="What families have shared. Flag anything that worries you to come back to it later. Private messages are never shown here."
      >
        <div className="mb-4 flex flex-wrap gap-2">
          {TABS.map(({ id, label }) => (
            <Button
              key={id}
              variant={tab === id ? 'default' : 'outline'}
              aria-pressed={tab === id}
              onClick={() => {
                setTab(id);
                setKind('all');
                setPage(1);
              }}
            >
              {label}
            </Button>
          ))}
        </div>
        <DataState sources={[source, families]} skeleton={<CardSkeletonGrid count={6} />}>
          <div className="mb-6 flex flex-col gap-3 sm:flex-row">
            <select
              aria-label="Family"
              value={familyId}
              onChange={(e) => {
                setFamilyId(e.target.value);
                setPage(1);
              }}
              className="h-10 rounded-md border border-input bg-background px-3 text-sm"
            >
              <option value="all">All families</option>
              {families.data?.map((f) => (
                <option key={f.id} value={f.id}>
                  {f.name}
                </option>
              ))}
            </select>
            {tab !== 'news' && (
              <select
                aria-label="Type"
                value={kind}
                onChange={(e) => {
                  setKind(e.target.value as typeof kind);
                  setPage(1);
                }}
                className="h-10 rounded-md border border-input bg-background px-3 text-sm"
              >
                <option value="all">Everything</option>
                <option value="photo">Photos</option>
                <option value="video">Videos</option>
                {tab === 'moments' && <option value="voice">Voice notes</option>}
              </select>
            )}
          </div>

          {total === 0 ? (
            <EmptyState title="Nothing here yet" icon={Heart} />
          ) : tab === 'news' ? (
            <ul className="space-y-4">
              {onThisPage(posts).map((post) => (
                <li key={post.id} className="rounded-xl border bg-white p-5 shadow-sm">
                  <div className="flex items-start justify-between gap-3">
                    <h2 className="font-semibold text-gray-900">{post.title}</h2>
                    <div className="flex shrink-0 gap-2">
                      {post.isPublic && <Badge>Public</Badge>}
                      <Badge variant="secondary">{announcementBadgeLabel(post)}</Badge>
                    </div>
                  </div>
                  <p className="text-sm text-gray-500">
                    {post.authorName} · {familyName(post.groupId) ?? 'Unknown family'} ·{' '}
                    {formatDate(post.createdAt)}
                  </p>
                  {post.body && (
                    <p className="mt-3 whitespace-pre-wrap break-words text-sm text-gray-800">
                      {post.body}
                    </p>
                  )}
                  {post.photos.length > 0 && (
                    <div className="mt-3 flex flex-wrap gap-2">
                      {post.photos.map((url) => (
                        <a key={url} href={url} target="_blank" rel="noopener noreferrer">
                          {/* eslint-disable-next-line @next/next/no-img-element */}
                          <img
                            src={url}
                            alt={`Photo from ${post.title}`}
                            className="h-28 w-28 rounded-lg object-cover"
                          />
                        </a>
                      ))}
                    </div>
                  )}
                </li>
              ))}
            </ul>
          ) : (
            <div className="grid gap-4 sm:grid-cols-2 xl:grid-cols-3">
              {onThisPage(items).map((item) => (
                <ContentCard key={item.id} item={item} familyName={familyName(item.groupId)}>
                  <Button
                    variant="outline"
                    size="sm"
                    className="w-full"
                    disabled={busy || item.flagged}
                    onClick={() => flag(item)}
                  >
                    <Flag className="mr-1 h-4 w-4" />
                    {item.flagged ? 'Flagged' : 'Flag'}
                  </Button>
                </ContentCard>
              ))}
            </div>
          )}
          {total > PAGE_SIZE && (
            <div className="mt-4 overflow-hidden rounded-xl border bg-white shadow-sm">
              <Pagination
                page={page}
                totalPages={totalPages}
                totalItems={total}
                pageSize={PAGE_SIZE}
                onPageChange={setPage}
              />
            </div>
          )}
        </DataState>
      </AdminShell>
    </AdminGuard>
  );
}

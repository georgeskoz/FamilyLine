'use client';

import { useState } from 'react';
import { doc, updateDoc } from 'firebase/firestore';
import { getDb } from '@familyline/shared';
import { ShieldAlert } from 'lucide-react';
import { AdminGuard } from '@/components/AdminGuard';
import { AdminShell } from '@/components/Sidebar';
import { Button } from '@/components/ui/button';
import { ConfirmDialog } from '@/components/admin/ConfirmDialog';
import { ContentCard } from '@/components/admin/ContentCard';
import { DataState } from '@/components/admin/DataState';
import { EmptyState } from '@/components/admin/EmptyState';
import { CardSkeletonGrid } from '@/components/admin/Skeletons';
import { useAdminAction } from '@/hooks/useAdminAction';
import { useFamilies, useFlaggedMedia, useFlaggedMoments } from '@/hooks/useAdminData';
import { deleteAlbumItem, deleteMoment } from '@/lib/adminActions';
import { fromMedia, fromMoment, KIND_LABELS, SharedItem } from '@/lib/sharedItems';

export default function ModerationPage() {
  const moments = useFlaggedMoments();
  const media = useFlaggedMedia();
  const families = useFamilies();
  const { busy, run } = useAdminAction();
  const [deleting, setDeleting] = useState<SharedItem | null>(null);

  const items = [
    ...(moments.data ?? []).map(fromMoment),
    ...(media.data ?? []).map(fromMedia),
  ].sort((a, b) => b.createdAt - a.createdAt);

  const describe = (item: SharedItem) =>
    `${KIND_LABELS[item.kind].toLowerCase()} from ${item.personName}`;

  const keep = (item: SharedItem) =>
    run({
      work: () =>
        updateDoc(doc(getDb(), item.source, item.id), {
          flagged: false,
          moderationStatus: 'approved',
        }),
      success: 'Kept, and no longer flagged',
      failure: 'That didn’t work. Please try again.',
      action: 'approve_moment',
      targetType: 'moment',
      targetId: item.id,
      details: `Kept a flagged ${describe(item)}`,
    });

  const confirmDelete = async () => {
    if (!deleting) return;
    const done = await run({
      work: () =>
        deleting.source === 'moments'
          ? deleteMoment(deleting.original)
          : deleteAlbumItem(deleting.original),
      success: 'Deleted',
      failure: 'It was not deleted. Please try again.',
      action: 'remove_moment',
      targetType: 'moment',
      targetId: deleting.id,
      details: `Deleted a flagged ${describe(deleting)}`,
    });
    if (done) setDeleting(null);
  };

  return (
    <AdminGuard>
      <AdminShell
        title="Flagged content"
        intro="Things you flagged on the “Photos and posts” page. The family can still see them until you delete them."
      >
        <DataState sources={[moments, media, families]} skeleton={<CardSkeletonGrid count={6} />}>
          {items.length === 0 ? (
            <EmptyState title="Nothing is flagged" icon={ShieldAlert} />
          ) : (
            <div className="grid gap-4 sm:grid-cols-2 xl:grid-cols-3">
              {items.map((item) => (
                <ContentCard
                  key={`${item.source}-${item.id}`}
                  item={item}
                  familyName={families.data?.find((f) => f.id === item.groupId)?.name}
                >
                  <Button
                    variant="outline"
                    size="sm"
                    className="flex-1"
                    disabled={busy}
                    onClick={() => keep(item)}
                  >
                    Keep it
                  </Button>
                  <Button
                    variant="destructive"
                    size="sm"
                    className="flex-1"
                    onClick={() => setDeleting(item)}
                  >
                    Delete
                  </Button>
                </ContentCard>
              ))}
            </div>
          )}
        </DataState>
        <ConfirmDialog
          open={!!deleting}
          title="Delete this for good?"
          description={`The ${deleting ? describe(deleting) : ''} will disappear for the whole family. This can’t be undone.`}
          confirmLabel="Delete for good"
          destructive
          loading={busy}
          onConfirm={confirmDelete}
          onCancel={() => setDeleting(null)}
        />
      </AdminShell>
    </AdminGuard>
  );
}
